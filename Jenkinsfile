// Jenkinsfile - Build -> Trivy -> Push ECR -> Deploy EKS (microservice ui)
pipeline {
  agent any

  options {
    timeout(time: 30, unit: 'MINUTES')
  }

  environment {
    AWS_REGION  = 'us-east-1'
    CLUSTER     = 'eks-shopops'
    AWS_ACCOUNT = sh(script: 'aws sts get-caller-identity --query Account --output text', returnStdout: true).trim()
    REGISTRY    = "${AWS_ACCOUNT}.dkr.ecr.${AWS_REGION}.amazonaws.com"
    IMAGE       = "${REGISTRY}/retail-ui:${BUILD_NUMBER}"
  }

  stages {
    stage('Build Docker Image') {
      steps {
        sh 'docker build -t $IMAGE src/ui'
      }
    }

    stage('Trivy Security Scan') {
      steps {
        // TMPDIR sur le disque : /tmp est en memoire et trop petit pour la base Java de Trivy.
        // exit-code 0 : le scan informe mais ne bloque pas la pipeline.
        sh 'TMPDIR=/var/tmp trivy image --scanners vuln --severity HIGH,CRITICAL --exit-code 0 --no-progress $IMAGE'
      }
    }

    stage('Push to Amazon ECR') {
      steps {
        sh '''
          aws ecr get-login-password --region $AWS_REGION | docker login --username AWS --password-stdin $REGISTRY
          docker push $IMAGE
        '''
      }
    }

    stage('Deploy to Amazon EKS') {
      steps {
        sh '''
          aws eks update-kubeconfig --name $CLUSTER --region $AWS_REGION
          kubectl set image deployment/ui ui=$IMAGE -n retail
          kubectl rollout status deployment/ui -n retail --timeout=180s
        '''
      }
      post {
        failure {
          // Retour automatique a la version precedente si le deploiement echoue
          sh 'kubectl rollout undo deployment/ui -n retail || true'
        }
      }
    }
  }

  post {
    always {
      cleanWs()
    }
  }
}
